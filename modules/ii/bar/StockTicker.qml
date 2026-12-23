pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

MouseArea {
    id: root

    property color contentColor: Appearance.colors.colOnLayer1
    property bool contentColorOverridden: false
    property bool isMaterial: Config.options.bar.cornerStyle === 3 || Config.options.bar.cornerStyle === 4
    property bool vertical: Config.options.bar.vertical

    readonly property var selectedList: (Stocks.selectedSymbols && Stocks.selectedSymbols.length > 0)
        ? Stocks.selectedSymbols
        : [Stocks.activeSymbol]
    readonly property bool multiMode: selectedList.length > 1
    readonly property var quote: Stocks.activeQuote
    readonly property var chart: Stocks.activeChart
    readonly property bool hasPrice: (root.quote?.price ?? 0) > 0
    readonly property bool isPositive: (root.quote?.change ?? 0) >= 0

    readonly property bool showIcon: Config.options.bar.stockTicker?.showIcon ?? true
    readonly property bool showTicker: Config.options.bar.stockTicker?.showTicker ?? true
    readonly property bool showChangePercent: Config.options.bar.stockTicker?.showChangePercent ?? true
    readonly property bool scrollToSwitch: Config.options.bar.stockTicker?.scrollToSwitch ?? true
    readonly property bool compactSymbols: Config.options.bar.stockTicker?.compactSymbols ?? true

    readonly property color upColor: "#4ade80"
    readonly property color downColor: "#f87171"
    readonly property color baseTextColor: (isMaterial && !contentColorOverridden)
        ? Appearance.colors.colOnPrimaryContainer
        : root.contentColor
    readonly property color trendColor: !root.hasPrice
        ? root.baseTextColor
        : (root.isPositive ? root.upColor : root.downColor)

    readonly property string formattedPrice: root.hasPrice
        ? Stocks.formatCompactPrice(root.quote.price, root.quote.currency)
        : "--"
    readonly property string formattedChangePercent: root.hasPrice
        ? Stocks.formatPercent(root.quote.changePercent)
        : ""
    readonly property string formattedChangeDollar: root.hasPrice
        ? Stocks.formatChange(root.quote.change, root.quote.currency)
        : "--"

    function labelForSymbol(sym) {
        return (root.compactSymbols || root.multiMode) ? Stocks.shortSymbol(sym) : sym
    }

    function openPopupFor(sym) {
        if (sym && sym !== Stocks.activeSymbol) {
            Stocks.selectSymbol(sym, false)
            if (!popupLoader.active) {
                popupLoader.active = true
            }
            return
        }
        if (popupLoader.active && popupLoader.item) {
            popupLoader.item.close()
        } else {
            popupLoader.active = true
        }
    }

    implicitWidth: vertical
        ? (isMaterial ? 32 : 36)
        : Math.max(24, (contentLoader.item?.implicitWidth ?? contentLoader.implicitWidth) + (isMaterial ? 12 : 10))
    implicitHeight: vertical
        ? Math.max(24, (contentLoader.item?.implicitHeight ?? contentLoader.implicitHeight) + 8)
        : Appearance.sizes.barHeight

    acceptedButtons: Qt.LeftButton
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    cursorShape: Qt.PointingHandCursor

    Component.onCompleted: Stocks.consumers++
    Component.onDestruction: Stocks.consumers = Math.max(0, Stocks.consumers - 1)

    onClicked: root.openPopupFor("")

    onWheel: (wheel) => {
        if (!root.scrollToSwitch) {
            wheel.accepted = false
            return
        }
        if (wheel.angleDelta.y !== 0) {
            Stocks.cycleSymbol(wheel.angleDelta.y > 0 ? -1 : 1)
        }
    }

    Loader {
        id: contentLoader
        anchors.centerIn: parent
        sourceComponent: root.vertical ? colContent : rowContent
    }

    Component {
        id: rowContent
        RowLayout {
            spacing: root.multiMode ? 6 : 5

            Repeater {
                model: root.selectedList
                delegate: RowLayout {
                    id: stockItem
                    required property string modelData
                    required property int index
                    readonly property var q: Stocks.quoteFor(modelData)
                    readonly property bool hasP: (q?.price ?? 0) > 0
                    readonly property bool isUp: (q?.change ?? 0) >= 0
                    readonly property int tickDir: q?.tickDirection ?? 0
                    readonly property color itemTrend: !hasP ? root.baseTextColor : (isUp ? root.upColor : root.downColor)

                    spacing: 4

                    // Subtle divider between stocks when showing 2-3 tickers
                    Rectangle {
                        visible: stockItem.index > 0
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 12
                        Layout.rightMargin: 2
                        Layout.alignment: Qt.AlignVCenter
                        color: Qt.alpha(root.baseTextColor, 0.25)
                    }

                    Item {
                        implicitWidth: stockContentRow.implicitWidth
                        implicitHeight: stockContentRow.implicitHeight
                        Layout.alignment: Qt.AlignVCenter

                        RowLayout {
                            id: stockContentRow
                            anchors.centerIn: parent
                            spacing: 4

                            MaterialSymbol {
                                visible: root.showIcon
                                text: !stockItem.hasP ? "show_chart" : (stockItem.isUp ? "trending_up" : "trending_down")
                                iconSize: root.multiMode ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.normal
                                color: stockItem.itemTrend
                                Layout.alignment: Qt.AlignVCenter
                            }

                            StyledText {
                                visible: root.showTicker
                                text: root.labelForSymbol(stockItem.modelData)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: stockItem.modelData === Stocks.activeSymbol && root.multiMode ? Font.Bold : Font.Medium
                                color: Qt.alpha(root.baseTextColor, stockItem.modelData === Stocks.activeSymbol ? 0.9 : 0.72)
                                Layout.alignment: Qt.AlignVCenter
                            }

                            StyledText {
                                text: stockItem.hasP
                                    ? Stocks.formatCompactPrice(stockItem.q.price, stockItem.q.currency)
                                    : "--"
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                color: stockItem.tickDir > 0
                                    ? root.upColor
                                    : (stockItem.tickDir < 0 ? root.downColor : root.baseTextColor)
                                Layout.alignment: Qt.AlignVCenter

                                Behavior on color {
                                    ColorAnimation { duration: stockItem.tickDir !== 0 ? 100 : 450 }
                                }
                            }

                            StyledText {
                                visible: root.showChangePercent && stockItem.hasP
                                text: Stocks.formatPercent(stockItem.q.changePercent)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                font.features: ({ "tnum": 1 })
                                color: stockItem.itemTrend
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openPopupFor(stockItem.modelData)
                            onWheel: (wheel) => { wheel.accepted = false }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: colContent
        ColumnLayout {
            spacing: root.multiMode ? 4 : 0

            Repeater {
                model: root.selectedList
                delegate: ColumnLayout {
                    id: vStockItem
                    required property string modelData
                    required property int index
                    readonly property var q: Stocks.quoteFor(modelData)
                    readonly property bool hasP: (q?.price ?? 0) > 0
                    readonly property bool isUp: (q?.change ?? 0) >= 0
                    readonly property int tickDir: q?.tickDirection ?? 0
                    readonly property color itemTrend: !hasP ? root.baseTextColor : (isUp ? root.upColor : root.downColor)

                    spacing: 0
                    Layout.alignment: Qt.AlignHCenter

                    Rectangle {
                        visible: vStockItem.index > 0
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 1
                        Layout.bottomMargin: 2
                        Layout.alignment: Qt.AlignHCenter
                        color: Qt.alpha(root.baseTextColor, 0.22)
                    }

                    Item {
                        implicitWidth: vStockContentCol.implicitWidth
                        implicitHeight: vStockContentCol.implicitHeight
                        Layout.alignment: Qt.AlignHCenter

                        ColumnLayout {
                            id: vStockContentCol
                            anchors.centerIn: parent
                            spacing: 0

                            StyledText {
                                visible: root.showTicker
                                text: root.labelForSymbol(vStockItem.modelData)
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: vStockItem.modelData === Stocks.activeSymbol && root.multiMode ? Font.Bold : Font.Medium
                                color: Qt.alpha(root.baseTextColor, vStockItem.modelData === Stocks.activeSymbol ? 0.9 : 0.72)
                                Layout.alignment: Qt.AlignHCenter
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            StyledText {
                                text: vStockItem.hasP ? Stocks.formatNumber(vStockItem.q.price, Stocks.decimalsFor(vStockItem.q.price)) : "--"
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                color: vStockItem.tickDir > 0
                                    ? root.upColor
                                    : (vStockItem.tickDir < 0 ? root.downColor : root.baseTextColor)
                                Layout.alignment: Qt.AlignHCenter

                                Behavior on color {
                                    ColorAnimation { duration: vStockItem.tickDir !== 0 ? 100 : 450 }
                                }
                            }

                            StyledText {
                                visible: root.showChangePercent && vStockItem.hasP
                                text: vStockItem.hasP ? `${vStockItem.q.changePercent >= 0 ? "+" : ""}${vStockItem.q.changePercent.toFixed(1)}%` : ""
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.features: ({ "tnum": 1 })
                                color: vStockItem.itemTrend
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openPopupFor(vStockItem.modelData)
                            onWheel: (wheel) => { wheel.accepted = false }
                        }
                    }
                }
            }
        }
    }

    // Lightweight hover preview (automatically suppressed while interactive popup is open)
    StyledPopup {
        id: hoverPreview
        hoverTarget: root
        suppressed: popupLoader.active

        ColumnLayout {
            implicitWidth: root.multiMode ? 268 : 236
            spacing: 8

            // Multi-stock overview rows when 2-3 stocks are pinned
            ColumnLayout {
                visible: root.multiMode
                Layout.fillWidth: true
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        text: Translation.tr("Pinned Stocks (%1/3)").arg(root.selectedList.length)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnSurfaceVariant
                        opacity: 0.78
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        implicitWidth: multiStatusRow.implicitWidth + 10
                        implicitHeight: 18
                        radius: Appearance.rounding.full
                        color: Stocks.wsConnected
                            ? Qt.alpha(root.upColor, 0.16)
                            : Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.14)

                        RowLayout {
                            id: multiStatusRow
                            anchors.centerIn: parent
                            spacing: 4

                            Rectangle {
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: 3
                                color: Stocks.wsConnected ? root.upColor : Appearance.colors.colOnSurfaceVariant
                            }

                            StyledText {
                                text: Stocks.wsConnected ? "LIVE" : "SYNC"
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Stocks.wsConnected ? root.upColor : Appearance.colors.colOnSurfaceVariant
                            }
                        }
                    }
                }

                Repeater {
                    model: root.selectedList
                    delegate: Rectangle {
                        id: previewRow
                        required property string modelData
                        readonly property var q: Stocks.quoteFor(modelData)
                        readonly property bool hasP: (q?.price ?? 0) > 0
                        readonly property bool isUp: (q?.change ?? 0) >= 0

                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Appearance.rounding.small
                        color: modelData === Stocks.activeSymbol
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.14)
                            : Appearance.colors.colSurfaceContainerLow

                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            spacing: 8

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: -2
                                StyledText {
                                    text: Stocks.shortSymbol(previewRow.modelData)
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnSurface
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: Stocks.marketSessionLabel(previewRow.q)
                                    font.pixelSize: 10
                                    color: Appearance.colors.colOnSurfaceVariant
                                    opacity: 0.72
                                    elide: Text.ElideRight
                                }
                            }

                            ColumnLayout {
                                spacing: -2
                                StyledText {
                                    Layout.alignment: Qt.AlignRight
                                    text: previewRow.hasP
                                        ? Stocks.formatPrice(previewRow.q.price, previewRow.q.currency)
                                        : "--"
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Bold
                                    font.features: ({ "tnum": 1 })
                                    color: Appearance.colors.colOnSurface
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignRight
                                    visible: previewRow.hasP
                                    text: `${Stocks.formatChange(previewRow.q.change, "")} (${Stocks.formatPercent(previewRow.q.changePercent)})`
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    font.features: ({ "tnum": 1 })
                                    color: previewRow.isUp ? root.upColor : root.downColor
                                }
                            }
                        }
                    }
                }
            }

            // Single-stock rich header when only 1 stock is pinned
            RowLayout {
                visible: !root.multiMode
                Layout.fillWidth: true
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: -1

                    StyledText {
                        Layout.fillWidth: true
                        text: root.quote?.name && root.quote.name !== Stocks.activeSymbol
                            ? `${root.quote.name} (${Stocks.activeSymbol})`
                            : Stocks.activeSymbol
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: (root.quote?.exchange ?? "").length > 0
                        text: `${root.quote.exchange} · ${root.quote.currency}`
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnSurfaceVariant
                        opacity: 0.7
                    }
                }

                Rectangle {
                    implicitWidth: hoverStatusRow.implicitWidth + 10
                    implicitHeight: 18
                    radius: Appearance.rounding.full
                    color: Stocks.wsConnected
                        ? Qt.alpha(root.upColor, 0.16)
                        : Qt.alpha(Appearance.colors.colOnSurfaceVariant, 0.14)

                    RowLayout {
                        id: hoverStatusRow
                        anchors.centerIn: parent
                        spacing: 4

                        Rectangle {
                            implicitWidth: 6
                            implicitHeight: 6
                            radius: 3
                            color: Stocks.wsConnected ? root.upColor : Appearance.colors.colOnSurfaceVariant
                        }

                        StyledText {
                            text: Stocks.wsConnected ? "LIVE" : "SYNC"
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: Stocks.wsConnected ? root.upColor : Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }
            }

            RowLayout {
                visible: !root.multiMode
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    text: root.hasPrice ? Stocks.formatPrice(root.quote.price, root.quote.currency) : "--"
                    font.pixelSize: Appearance.font.pixelSize.huge
                    font.weight: Font.Bold
                    font.features: ({ "tnum": 1 })
                    color: Appearance.colors.colOnSurface
                }

                StyledText {
                    visible: root.hasPrice
                    text: `${root.formattedChangeDollar} (${root.formattedChangePercent})`
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    font.features: ({ "tnum": 1 })
                    color: root.trendColor
                    Layout.alignment: Qt.AlignBaseline
                    elide: Text.ElideRight
                }
            }

            // Mini intraday sparkline preview (for active stock)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                radius: Appearance.rounding.small
                color: Appearance.colors.colSurfaceContainerLow

                Canvas {
                    id: miniSpark
                    anchors { fill: parent; margins: 6 }
                    antialiasing: true
                    property var chartRef: root.chart
                    property color strokeCol: root.trendColor
                    onChartRefChanged: requestPaint()
                    onStrokeColChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset()
                        const pts = chartRef?.points
                        if (!pts || pts.length < 2 || width <= 4 || height <= 4) return

                        const minV = chartRef.min
                        const maxV = chartRef.max
                        const span = Math.max(maxV - minV, minV * 0.0005, 0.0001)
                        const padY = 3
                        const plotH = Math.max(1, height - padY * 2)

                        const grad = ctx.createLinearGradient(0, padY, 0, height - padY)
                        grad.addColorStop(0, Qt.alpha(strokeCol, 0.28))
                        grad.addColorStop(1, Qt.alpha(strokeCol, 0.0))

                        ctx.beginPath()
                        for (let i = 0; i < pts.length; i++) {
                            const px = (i / (pts.length - 1)) * width
                            const py = padY + (1 - (pts[i].p - minV) / span) * plotH
                            if (i === 0) ctx.moveTo(px, py)
                            else ctx.lineTo(px, py)
                        }
                        ctx.lineTo(width, height - padY)
                        ctx.lineTo(0, height - padY)
                        ctx.closePath()
                        ctx.fillStyle = grad
                        ctx.fill()

                        ctx.beginPath()
                        for (let i = 0; i < pts.length; i++) {
                            const px = (i / (pts.length - 1)) * width
                            const py = padY + (1 - (pts[i].p - minV) / span) * plotH
                            if (i === 0) ctx.moveTo(px, py)
                            else ctx.lineTo(px, py)
                        }
                        ctx.strokeStyle = strokeCol
                        ctx.lineWidth = 1.8
                        ctx.lineJoin = "round"
                        ctx.lineCap = "round"
                        ctx.stroke()
                    }
                }
            }

            ColumnLayout {
                visible: !root.multiMode
                Layout.fillWidth: true
                spacing: 3

                StyledPopupValueRow {
                    Layout.fillWidth: true
                    icon: "schedule"
                    label: "Session"
                    value: Stocks.marketSessionLabel(root.quote)
                }

                StyledPopupValueRow {
                    Layout.fillWidth: true
                    visible: (root.quote?.previousClose ?? 0) > 0
                    icon: "history"
                    label: "Prev Close"
                    value: Stocks.formatPrice(root.quote.previousClose, root.quote.currency)
                }

                StyledPopupValueRow {
                    Layout.fillWidth: true
                    visible: (root.quote?.dayHigh ?? 0) > 0 && (root.quote?.dayLow ?? 0) > 0
                    icon: "unfold_more"
                    label: "Range"
                    value: `${Stocks.formatCompactPrice(root.quote.dayLow, root.quote.currency)} – ${Stocks.formatCompactPrice(root.quote.dayHigh, root.quote.currency)}`
                }

                StyledPopupValueRow {
                    Layout.fillWidth: true
                    icon: "bolt"
                    label: "Updated"
                    value: Stocks.formatUpdatedTime(root.quote.lastUpdateMs)
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.scrollToSwitch
                    ? Translation.tr("Click to manage up to 3 stocks & chart · Scroll to cycle")
                    : Translation.tr("Click to manage up to 3 stocks & inspect chart")
                font.pixelSize: 10
                color: Appearance.colors.colOnSurfaceVariant
                opacity: 0.65
            }
        }
    }

    // Full interactive click popup (chart scrubbing, timeframes, up to 3 pinned stocks, smart search)
    Loader {
        id: popupLoader
        active: false
        sourceComponent: StockTickerPopup {
            anchor {
                window: root.QsWindow.window
                item: root
                gravity: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
                edges: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
            }
            onPopupClosed: popupLoader.active = false
        }
    }
}
